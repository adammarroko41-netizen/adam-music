import AVFoundation

enum MetadataReader {
    /// FLAC via our own parser (reliable ISRC/track numbers), everything else via AVFoundation.
    /// Never throws; missing values stay nil and `Track.make` falls back to the file name.
    static func read(url: URL) async -> (metadata: ScannedMetadata, artwork: Data?) {
        if url.pathExtension.lowercased() == "flac", let tags = FLACMetadataParser.read(url: url) {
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
        let artworkItem = AVMetadataItem.metadataItems(from: common, filteredByIdentifier: .commonIdentifierArtwork).first
        let artwork = try? await artworkItem?.load(.dataValue)
        return (m, artwork ?? nil)
    }

    /// Ogg: tags from the file itself, sound from the converted copy, which is made here if it is missing.
    /// A file that cannot be converted gets a marker, so it is not tried again on every scan; it shows up but cannot play.
    static func readOgg(url: URL, convertingTo target: URL) async -> (metadata: ScannedMetadata, artwork: Data?) {
        let info = OggPacketReader.info(url: url)
        var metadata = info?.tags.metadata ?? ScannedMetadata()
        if FileManager.default.fileExists(atPath: target.path) {
            metadata.duration = await duration(of: AVURLAsset(url: target))
        } else if !FileManager.default.fileExists(atPath: OggConverter.failureMarker(for: target).path) {
            do {
                metadata.duration = try OggConverter.convert(url, to: target)
            } catch {
                try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                FileManager.default.createFile(atPath: OggConverter.failureMarker(for: target).path, contents: nil)
            }
        }
        return (metadata, info?.tags.picture)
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
        if url.pathExtension.lowercased() == "flac", let tags = FLACMetadataParser.read(url: url) {
            embedded = ["LYRICS", "SYNCEDLYRICS", "UNSYNCEDLYRICS", "UNSYNCED LYRICS"].lazy.compactMap { tags.first($0) }.first
        } else {
            embedded = (try? await AVURLAsset(url: url).load(.lyrics)) ?? nil
        }
        let sidecar = try? String(contentsOf: url.deletingPathExtension().appendingPathExtension("lrc"), encoding: .utf8)
        let candidates = [embedded, sidecar].compactMap { Lyrics.parse($0) }
        return candidates.first(where: Lyrics.isSynced) ?? candidates.first
    }
}
