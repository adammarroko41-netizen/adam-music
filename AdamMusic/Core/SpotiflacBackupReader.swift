import Foundation
import ZIPFoundation

struct ImportedEntry: Codable, Hashable {
    var title: String
    var artist: String
    var album: String?
    var isrc: String?
    var durationSeconds: Double?
}

struct ImportedPlaylist: Codable, Hashable {
    var name: String
    var entries: [ImportedEntry]
}

enum BackupError: Error, Equatable { case unreadableArchive, tooLarge, noPlaylistsFound }

/// Reads playlists (name + exact order) from a SpotiFLAC backup ZIP.
/// The ZIP is read in memory (never extracted to disk) and searched structurally,
/// so it survives SpotiFLAC renaming files inside the archive.
enum SpotiflacBackupReader {
    static let maxArchiveBytes = 200 << 20
    static let maxJSONBytes = 20 << 20

    static func read(zipAt url: URL) throws -> [ImportedPlaylist] {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= maxArchiveBytes else { throw BackupError.tooLarge }
        let archive: Archive
        do { archive = try Archive(url: url, accessMode: .read) } catch { throw BackupError.unreadableArchive }
        for entry in archive where entry.type == .file && entry.path.lowercased().hasSuffix(".json") {
            guard Int64(entry.uncompressedSize) <= Int64(maxJSONBytes) else { continue }
            var data = Data()
            do { _ = try archive.extract(entry) { data.append($0) } } catch { continue }
            if let playlists = parse(jsonData: data) { return playlists }
        }
        throw BackupError.noPlaylistsFound
    }

    static func parse(jsonData: Data) -> [ImportedPlaylist]? {
        guard let root = try? JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed]) else { return nil }
        return findPlaylists(in: root, depth: 0)
    }

    private static func findPlaylists(in value: Any, depth: Int) -> [ImportedPlaylist]? {
        guard depth < 8 else { return nil }
        if let string = value as? String {
            guard string.contains("\"playlists\""), let data = string.data(using: .utf8),
                  let nested = try? JSONSerialization.jsonObject(with: data) else { return nil }
            return findPlaylists(in: nested, depth: depth + 1)
        }
        if let dict = value as? [String: Any] {
            if let raw = dict["playlists"] as? [Any] {
                let lists = raw.compactMap { playlist(from: $0) }
                if !lists.isEmpty || raw.isEmpty { return lists }
            }
            for (_, child) in dict {
                if let found = findPlaylists(in: child, depth: depth + 1) { return found }
            }
        }
        if let array = value as? [Any] {
            for child in array {
                if let found = findPlaylists(in: child, depth: depth + 1) { return found }
            }
        }
        return nil
    }

    private static func playlist(from value: Any) -> ImportedPlaylist? {
        guard let dict = value as? [String: Any],
              let name = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty
        else { return nil }
        let tracks = dict["tracks"] as? [Any] ?? []
        return ImportedPlaylist(name: name, entries: tracks.compactMap { entry(from: $0) })
    }

    private static func entry(from value: Any) -> ImportedEntry? {
        guard let dict = value as? [String: Any] else { return nil }
        var track = dict
        if let object = dict["track"] as? [String: Any] {
            track = object
        } else if let string = (dict["track"] ?? dict["track_json"]) as? String, let data = string.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            track = object
        }
        guard let title = (track["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty
        else { return nil }
        let artist = (track["artistName"] as? String) ?? (track["artist"] as? String) ?? ""
        let rawDuration = (track["duration"] as? NSNumber)?.doubleValue
        let isrc = (track["isrc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ImportedEntry(title: title, artist: artist, album: track["albumName"] as? String,
                             isrc: (isrc?.isEmpty ?? true) ? nil : isrc,
                             durationSeconds: rawDuration.map { $0 > 10_000 ? $0 / 1000 : $0 })
    }
}
