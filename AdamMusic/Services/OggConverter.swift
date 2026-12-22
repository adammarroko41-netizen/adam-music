import AVFoundation
import StbVorbis

/// iOS cannot play Ogg files, so each one is converted once into an AAC .m4a in the app's own folder.
/// Opus is decoded by iOS itself (only the Ogg container is the problem), Vorbis by stb_vorbis.
/// The original file is never touched.
enum OggConverter {
    enum Failure: Error {
        case unreadable
        case unsupportedChannels(Int)
        case decoder
    }

    /// Where the converted copy of a file lives. Name changes with size and date, so an edited file is converted again.
    static func convertedURL(in directory: URL, root: RootKind, relativePath: String, size: Int64, modified: Date) -> URL {
        let key = "\(root.rawValue)/\(relativePath)|\(size)|\(modified.timeIntervalSince1970)"
        return directory.appendingPathComponent(ArtworkCache.stableHash(key) + ".m4a")
    }

    /// Next to a converted file: marks a file that could not be converted.
    static func failureMarker(for converted: URL) -> URL { converted.appendingPathExtension("failed") }

    /// Converted, or tried and failed: either way there is nothing left to do for this file.
    static func isDone(_ converted: URL) -> Bool {
        FileManager.default.fileExists(atPath: converted.path)
            || hasFailed(converted)
    }

    static func hasFailed(_ converted: URL) -> Bool {
        FileManager.default.fileExists(atPath: failureMarker(for: converted).path)
    }

    /// Removes converted copies (and markers) of files that are no longer in the library.
    static func removeAll(in directory: URL, except keep: Set<String>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        // Names starting with „.“ are conversions in progress (see `convert`).
        for name in names where !name.hasPrefix(".") && !keep.contains(name)
            && !keep.contains((name as NSString).deletingPathExtension) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// Converts `source` into `destination` (an .m4a) and returns the duration in seconds.
    /// Writes to a temporary file first, so an interrupted conversion never leaves a broken song behind.
    @discardableResult
    static func convert(_ source: URL, to destination: URL) throws -> Double {
        guard let info = OggPacketReader.info(url: source) else { throw Failure.unreadable }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent("." + UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let frames: AVAudioFramePosition
        let sampleRate: Double
        switch info.codec {
        case let .opus(channels, preSkip, gainDB):
            sampleRate = 48000
            frames = try decodeOpus(source, channels: channels, preSkip: preSkip, gainDB: gainDB, into: temporary)
        case .vorbis:
            (frames, sampleRate) = try decodeVorbis(source, into: temporary)
        }
        guard frames > 0 else { throw Failure.decoder }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temporary, to: destination)
        return Double(frames) / sampleRate
    }

    // MARK: - Output

    /// AAC writer; the file is finished when this object goes away.
    private final class Writer {
        let file: AVAudioFile
        let format: AVAudioFormat
        private(set) var written: AVAudioFramePosition = 0

        init(url: URL, sampleRate: Double, channels: Int) throws {
            guard (1...2).contains(channels) else { throw Failure.unsupportedChannels(channels) }
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: channels == 1 ? 128_000 : 256_000,
            ]
            file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
            format = file.processingFormat
        }

        /// Writes `count` frames of `buffer` starting at `offset`, scaled by `gain`.
        func write(_ buffer: AVAudioPCMBuffer, from offset: Int = 0, count: Int? = nil, gain: Float = 1) throws {
            let count = min(count ?? Int(buffer.frameLength) - offset, Int(buffer.frameLength) - offset)
            guard count > 0 else { return }
            var chunk = buffer
            if offset > 0 || count < Int(buffer.frameLength) || gain != 1 {
                guard let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
                      let from = buffer.floatChannelData, let to = copy.floatChannelData else { throw Failure.decoder }
                for channel in 0..<Int(format.channelCount) {
                    for i in 0..<count { to[channel][i] = from[channel][offset + i] * gain }
                }
                copy.frameLength = AVAudioFrameCount(count)
                chunk = copy
            }
            try file.write(from: chunk)
            written += AVAudioFramePosition(count)
        }
    }

    // MARK: - Opus

    private static func decodeOpus(_ source: URL, channels: Int, preSkip: Int, gainDB: Double, into url: URL) throws -> AVAudioFramePosition {
        guard (1...2).contains(channels) else { throw Failure.unsupportedChannels(channels) }
        let reader = try OggPacketReader(url: source)
        _ = reader.nextPacket()  // OpusHead
        _ = reader.nextPacket()  // OpusTags
        var pending = reader.nextPacket()
        guard let firstAudio = pending else { throw Failure.decoder }

        var description = AudioStreamBasicDescription(
            mSampleRate: 48000, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(max(OggPacketReader.opusSamples(in: firstAudio), 120)), mBytesPerFrame: 0,
            mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 0, mReserved: 0)
        let writer = try Writer(url: url, sampleRate: 48000, channels: channels)
        guard let opusFormat = AVAudioFormat(streamDescription: &description),
              let converter = AVAudioConverter(from: opusFormat, to: writer.format),
              let output = AVAudioPCMBuffer(pcmFormat: writer.format, frameCapacity: 48000) else { throw Failure.decoder }

        // Total length from the last page: drops the encoder's padding at the end.
        let total = OggPacketReader.lastGranule(url: source).map { Int($0) - preSkip }
        let gain = Float(pow(10, gainDB / 20))
        var skip = preSkip
        var produced = 0

        while true {
            output.frameLength = 0
            var error: NSError?
            let status = converter.convert(to: output, error: &error) { _, inputStatus in
                guard let packet = pending, !packet.isEmpty else {
                    inputStatus.pointee = .endOfStream
                    return nil
                }
                let buffer = AVAudioCompressedBuffer(format: opusFormat, packetCapacity: 1, maximumPacketSize: packet.count)
                packet.withUnsafeBytes { buffer.data.copyMemory(from: $0.baseAddress!, byteCount: packet.count) }
                buffer.packetDescriptions?[0] = AudioStreamPacketDescription(
                    mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(packet.count))
                buffer.packetCount = 1
                buffer.byteLength = UInt32(packet.count)
                pending = reader.nextPacket()
                inputStatus.pointee = .haveData
                return buffer
            }
            if status == .error { throw error ?? Failure.decoder }
            var start = 0
            var count = Int(output.frameLength)
            if skip > 0 {
                start = min(skip, count)
                skip -= start
                count -= start
            }
            if let total { count = min(count, total - produced) }
            if count > 0 {
                try writer.write(output, from: start, count: count, gain: gain)
                produced += count
            }
            if status == .endOfStream || status == .inputRanDry { break }
            if let total, produced >= total { break }
        }
        return writer.written
    }

    // MARK: - Vorbis

    private static func decodeVorbis(_ source: URL, into url: URL) throws -> (AVAudioFramePosition, Double) {
        var error: Int32 = 0
        guard let vorbis = source.withUnsafeFileSystemRepresentation({ path in
            path.flatMap { stb_vorbis_open_filename($0, &error, nil) }
        }) else { throw Failure.unreadable }
        defer { stb_vorbis_close(vorbis) }
        let info = stb_vorbis_get_info(vorbis)
        let channels = Int(info.channels)
        let sampleRate = Double(info.sample_rate)
        guard sampleRate > 0 else { throw Failure.unreadable }
        let writer = try Writer(url: url, sampleRate: sampleRate, channels: channels)
        let capacity: Int32 = 8192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: writer.format, frameCapacity: AVAudioFrameCount(capacity)),
              let channelData = buffer.floatChannelData else { throw Failure.decoder }
        let pointers = UnsafeMutableRawPointer(mutating: UnsafeRawPointer(channelData))
            .assumingMemoryBound(to: UnsafeMutablePointer<Float>?.self)
        while true {
            let frames = stb_vorbis_get_samples_float(vorbis, Int32(channels), pointers, capacity)
            guard frames > 0 else { break }
            buffer.frameLength = AVAudioFrameCount(frames)
            try writer.write(buffer)
        }
        return (writer.written, sampleRate)
    }
}
