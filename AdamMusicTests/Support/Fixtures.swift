import Foundation
@testable import AdamMusic

func makeTrack(_ title: String, _ artist: String = "Artist", path: String? = nil, root: RootKind = .spotiflac,
               isrc: String? = nil, album: String = "Album", albumArtist: String? = nil,
               trackNumber: Int? = nil, discNumber: Int? = nil, duration: Double = 200,
               created: TimeInterval = 0) -> Track {
    Track(id: SongID.make(isrc: isrc, title: title, artist: artist), root: root,
          relativePath: path ?? "\(title) - \(artist).flac", title: title, artist: artist,
          albumArtist: albumArtist, album: album, trackNumber: trackNumber, discNumber: discNumber,
          isrc: isrc, duration: duration, created: Date(timeIntervalSince1970: created),
          modified: Date(timeIntervalSince1970: created), fileSize: 1)
}

/// A fresh, empty directory that is reused (wiped) per name, so repeated test iterations stay clean.
func makeTempDir(_ name: String = UUID().uuidString) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("AdamMusicTests", isDirectory: true)
        .appendingPathComponent(name, isDirectory: true)
    try? FileManager.default.removeItem(at: url)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Zips a directory with Foundation only (NSFileCoordinator .forUploading), no extra dependency.
func zipDirectory(_ dir: URL, to dest: URL) throws {
    var coordinationError: NSError?
    var copyError: Error?
    NSFileCoordinator().coordinate(readingItemAt: dir, options: .forUploading, error: &coordinationError) { zipURL in
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: zipURL, to: dest)
        } catch { copyError = error }
    }
    if let error = coordinationError ?? copyError { throw error }
}

/// A SpotiFLAC-like backup ZIP: playlists with tracks by title, artist "Artist".
func backupZip(_ playlists: [(String, [String])], in base: URL) throws -> URL {
    let dir = base.appendingPathComponent("backup-src-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let lists: [[String: Any]] = playlists.map { name, titles in
        let tracks: [[String: Any]] = titles.map { title in
            ["key": title, "track": ["name": title, "artistName": "Artist", "duration": 1] as [String: Any]]
        }
        return ["id": name, "name": name, "tracks": tracks]
    }
    let json: [String: Any] = ["playlists": lists]
    try JSONSerialization.data(withJSONObject: json).write(to: dir.appendingPathComponent("collections.json"))
    let zip = base.appendingPathComponent("backup-\(UUID().uuidString).zip")
    try zipDirectory(dir, to: zip)
    return zip
}
