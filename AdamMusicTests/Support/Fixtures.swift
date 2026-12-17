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
