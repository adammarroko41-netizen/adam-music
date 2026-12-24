import AVFoundation

enum MetadataReader {
    /// FLAC via our own parser (reliable ISRC/track numbers), everything else via AVFoundation.
    /// Never throws; missing values stay nil and `Track.make` falls back to the file name.
    static func read(url: URL) async -> (metadata: ScannedMetadata, artwork: Data?) {
        // On a GCD thread: a file that blocks (cloud placeholder) must not stall Swift's small task pool.
        if url.pathExtension.lowercased() == "flac", let tags = await Blocking.run({ FLACMetadataParser.read(url: url) }) {
            var metadata = tags.metadata
            if metadata.duration == 0 { metadata.duration = await duration(of: AVURLAsset(url: url)) }
            return (metadata, tags.picture)
        }
        let asset = AVURLAsset(url: url)
        var m = ScannedMetadata()
        m.duration = await duration(of: asset)
        let common = (try? await asset.load(.commonMetadata)) ?? []
        let all = (try? await asset.load(.metadata)) ?? []
        m.title = await string(common, .commonIdentifierTitle)
        m.artist = await string(common, .commonIdentifierArtist)
        m.album = await string(common, .commonIdentifierAlbumName)
        m.albumArtist = await string(all, .iTunesMetadataAlbumArtist)
        if m.albumArtist == nil { m.albumArtist = await string(all, .id3MetadataBand) }
        m.trackNumber = await number(all, id3: .id3MetadataTrackNumber, iTunes: .iTunesMetadataTrackNumber)
        m.discNumber = await number(all, id3: .id3MetadataPartOfASet, iTunes: .iTunesMetadataDiscNumber)
        m.isrc = await string(all, .id3MetadataInternationalStandardRecordingCode)
        for text in [await string(all, .iTunesMetadataReleaseDate), await string(all, .id3MetadataRecordingTime),
                     await string(all, .id3MetadataYear), await string(common, .commonIdentifierCreationDate)] where m.year == nil {
            m.year = FLACTags.year(text)
        }
        m.quality = await quality(of: asset, fileExtension: url.pathExtension.uppercased())
        let artworkItem = AVMetadataItem.metadataItems(from: common, filteredByIdentifier: .commonIdentifierArtwork).first
        let artwork = try? await artworkItem?.load(.dataValue)
        return (m, artwork ?? nil)
    }

    /// Ogg: tags (and for Opus the length) straight from the file. The playable copy is made later, after the scan
    /// (`LibraryController.convertOggFiles`), so a big Ogg library shows up at once.
    static func readOgg(url: URL) async -> (metadata: ScannedMetadata, artwork: Data?) {
        await Blocking.run {
            guard let info = OggPacketReader.info(url: url) else { return (ScannedMetadata(), nil) }
            var metadata = info.tags.metadata
            if case .opus = info.codec { metadata.quality = AudioQuality(codec: "Opus") } else { metadata.quality = AudioQuality(codec: "Ogg Vorbis") }
            if case let .opus(_, preSkip, _) = info.codec, let granule = OggPacketReader.lastGranule(url: url) {
                metadata.duration = max(0, Double(granule - Int64(preSkip)) / 48000)
            }
            return (metadata, info.tags.picture)
        }
    }

    private static func quality(of asset: AVURLAsset, fileExtension: String) async -> AudioQuality? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let format = try? await track.load(.formatDescriptions).first,
              let basic = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee else { return nil }
        var q = AudioQuality(codec: fileExtension, sampleRate: basic.mSampleRate, channels: Int(basic.mChannelsPerFrame))
        switch basic.mFormatID {
        case kAudioFormatLinearPCM:
            q.bitDepth = Int(basic.mBitsPerChannel)
            return q
        case kAudioFormatAppleLossless:
            q.codec = "ALAC"
            q.bitDepth = [1: 16, 2: 20, 3: 24, 4: 32][basic.mFormatFlags]
            return q
        case kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: q.codec = "AAC"
        case kAudioFormatMPEGLayer3: q.codec = "MP3"
        case kAudioFormatAC3: q.codec = "Dolby Digital"
        case kAudioFormatEnhancedAC3:
            q.codec = "Dolby Digital Plus"
            q.isAtmos = EAC3Parser.hasAtmos(firstFrames(of: track, in: asset))
        default: break
        }
        if let rate = try? await track.load(.estimatedDataRate), rate > 0 { q.kbps = Int((rate / 1000).rounded()) }
        return q
    }

    /// The first packet of the track as stored in the file, not decoded.
    private static func firstFrames(of track: AVAssetTrack, in asset: AVAsset) -> [UInt8] {
        guard let reader = try? AVAssetReader(asset: asset) else { return [] }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }
        defer { reader.cancelReading() }
        while let sample = output.copyNextSampleBuffer() {
            // Buffers without data only mark positions.
            guard let block = CMSampleBufferGetDataBuffer(sample), CMBlockBufferGetDataLength(block) > 0 else { continue }
            var bytes = [UInt8](repeating: 0, count: CMBlockBufferGetDataLength(block))
            guard CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count, destination: &bytes) == noErr else { return [] }
            return bytes
        }
        return []
    }

    private static func duration(of asset: AVURLAsset) async -> Double {
        guard let time = try? await asset.load(.duration), time.isNumeric else { return 0 }
        return time.seconds
    }

    private static func string(_ items: [AVMetadataItem], _ id: AVMetadataIdentifier) async -> String? {
        guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id).first else { return nil }
        let value = try? await item.load(.stringValue)
        return value ?? nil
    }

    /// ID3 stores "3/12" as text; iTunes stores big-endian bytes [0, 0, n_hi, n_lo, ...].
    private static func number(_ items: [AVMetadataItem], id3: AVMetadataIdentifier, iTunes: AVMetadataIdentifier) async -> Int? {
        if let text = await string(items, id3) { return FLACTags.leadingInt(text) }
        guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: iTunes).first,
              let data = (try? await item.load(.dataValue)) ?? nil, data.count >= 4 else { return nil }
        let bytes = [UInt8](data)
        let value = Int(bytes[2]) << 8 | Int(bytes[3])
        return value > 0 ? value : nil
    }
}

extension MetadataReader {
    /// Read on demand when a song starts, never stored in the index. Synced lyrics win over plain text;
    /// a „Song.lrc“ next to „Song.flac“ counts as well.
    static func lyrics(url: URL) async -> [LyricLine]? {
        var embedded: String?
        let ext = url.pathExtension.lowercased()
        let ownTags = ext == "flac" ? FLACMetadataParser.read(url: url)
            : OggPacketReader.extensions.contains(ext) ? OggPacketReader.info(url: url)?.tags : nil
        if let tags = ownTags {
            embedded = ["LYRICS", "SYNCEDLYRICS", "UNSYNCEDLYRICS", "UNSYNCED LYRICS"].lazy.compactMap { tags.first($0) }.first
        } else {
            embedded = (try? await AVURLAsset(url: url).load(.lyrics)) ?? nil
        }
        let sidecar = try? String(contentsOf: url.deletingPathExtension().appendingPathExtension("lrc"), encoding: .utf8)
        let candidates = [embedded, sidecar].compactMap { Lyrics.parse($0) }
        return candidates.first(where: Lyrics.isSynced) ?? candidates.first
    }
}
