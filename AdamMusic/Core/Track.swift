import Foundation

/// Which folder a file lives in: the SpotiFLAC folder, the app's own folder or one of the extra music folders.
/// Stored as a plain string, so existing caches ("spotiflac", "local") keep working.
struct RootKind: RawRepresentable, Codable, Hashable, Sendable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }

    static let spotiflac = RootKind(rawValue: "spotiflac")
    static let local = RootKind(rawValue: "local")
    static func extra(_ id: UUID) -> RootKind { RootKind(rawValue: "extra:" + id.uuidString) }
}

/// Tags as read from a file; any field may be missing.
struct ScannedMetadata: Equatable {
    var title: String?
    var artist: String?
    var albumArtist: String?
    var album: String?
    var trackNumber: Int?
    var discNumber: Int?
    var isrc: String?
    var duration: Double = 0
    var year: Int?
    var quality: AudioQuality?
}

struct Track: Codable, Hashable, Identifiable {
    var id: SongID
    var root: RootKind
    var relativePath: String
    var title: String
    var artist: String
    var albumArtist: String?
    var album: String
    var trackNumber: Int?
    var discNumber: Int?
    var isrc: String?
    var duration: Double
    var created: Date
    var modified: Date
    var fileSize: Int64
    var year: Int? = nil
    /// nil only for songs read before version 1.5; the next scan adds it.
    var quality: AudioQuality? = nil

    var isAtmos: Bool { quality?.isAtmos == true }
    var primaryArtist: String { Normalizer.primaryArtist(artist) }
    var displayAlbumArtist: String { albumArtist ?? primaryArtist }
    var albumKey: String { Normalizer.norm(displayAlbumArtist) + "|" + Normalizer.norm(album) }
    /// Name of the playlist folder if the file sits directly in a subfolder of the SpotiFLAC root.
    var playlistFolder: String? {
        guard root == .spotiflac else { return nil }
        let parts = relativePath.split(separator: "/")
        return parts.count == 2 ? String(parts[0]) : nil
    }
    /// Deterministic tie-break between duplicate files.
    var sortPath: String { relativePath + "\u{0}" + root.rawValue }

    static func make(root: RootKind, relativePath: String, metadata m: ScannedMetadata,
                     created: Date, modified: Date, fileSize: Int64) -> Track {
        let parsed = FilenameParser.parse((relativePath as NSString).lastPathComponent)
        let title = m.title.nonBlank ?? parsed.title
        let artist = m.artist.nonBlank ?? parsed.artist
        let parent = (relativePath as NSString).deletingLastPathComponent
        let album = m.album.nonBlank
            ?? (parent.isEmpty ? FilenameParser.unknownAlbum : (parent as NSString).lastPathComponent)
        return Track(id: SongID.make(isrc: m.isrc, title: title, artist: artist), root: root,
                     relativePath: relativePath, title: title, artist: artist,
                     albumArtist: m.albumArtist.nonBlank, album: album, trackNumber: m.trackNumber,
                     discNumber: m.discNumber, isrc: m.isrc.nonBlank, duration: m.duration,
                     created: created, modified: modified, fileSize: fileSize, year: m.year,
                     quality: m.quality ?? AudioQuality(codec: (relativePath as NSString).pathExtension.uppercased()))
    }
}

extension Track {
    private static let atmosSuffix = "#atmos"

    /// The same song as Atmos and as a normal file: two songs in the library, otherwise one would hide the other.
    /// The normal file keeps the plain id, so favourites and imported playlists stay with it.
    static func separatingAtmos(_ files: [Track]) -> [Track] {
        guard files.contains(where: \.isAtmos) else { return files }
        let normal = Set(files.filter { !$0.isAtmos }.map(\.id))
        return files.map { file in
            guard file.isAtmos else { return file }
            var file = file
            let raw = file.id.rawValue
            let plain = SongID(rawValue: raw.hasSuffix(atmosSuffix) ? String(raw.dropLast(atmosSuffix.count)) : raw)
            file.id = normal.contains(plain) ? SongID(rawValue: plain.rawValue + atmosSuffix) : plain
            return file
        }
    }
}

enum FilenameParser {
    static let unknownArtist = "Unbekannter Künstler"
    static let unknownAlbum = "Unbekanntes Album"

    /// "Title - Artist.ext" (SpotiFLAC default), split at the last " - ".
    static func parse(_ filename: String) -> (title: String, artist: String) {
        let base = (filename as NSString).deletingPathExtension
        if let range = base.range(of: " - ", options: .backwards) {
            let title = base[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            let artist = base[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if !title.isEmpty && !artist.isEmpty { return (title, artist) }
        }
        return (base, unknownArtist)
    }
}

extension Optional where Wrapped == String {
    /// nil for nil, empty or whitespace-only strings; trimmed otherwise.
    var nonBlank: String? {
        guard let s = self?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}
