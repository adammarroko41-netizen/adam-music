import Foundation

struct OwnPlaylist: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var songs: [SongID] = []
}

struct UserData: Codable, Equatable {
    var version = 1
    var favorites: [SongID: Date] = [:]
    var ownPlaylists: [OwnPlaylist] = []
    var importedPlaylists: [ImportedPlaylist] = []
    var hiddenFolders: Set<String> = []
    var folderBookmark: Data?
}

/// Rebuildable scan cache; losing it only costs a full rescan.
struct IndexCache: Codable, Equatable {
    var version = 1
    var files: [Track] = []
}

/// Two JSON files, written atomically. A user-data file that cannot be read is moved aside,
/// never overwritten, so favourites and playlists are not lost to a bad write or a bug.
final class Store {
    let directory: URL

    init(directory: URL) { self.directory = directory }

    static func appDefault() -> Store {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Store(directory: base.appendingPathComponent("AdamMusic", isDirectory: true))
    }

    private var userDataURL: URL { directory.appendingPathComponent("userdata.json") }
    private var indexURL: URL { directory.appendingPathComponent("index.json") }

    func loadUserData() -> (data: UserData, recovered: Bool) {
        guard FileManager.default.fileExists(atPath: userDataURL.path) else { return (UserData(), false) }
        if let raw = try? Data(contentsOf: userDataURL),
           let data = try? JSONDecoder().decode(UserData.self, from: raw) {
            return (data, false)
        }
        let aside = directory.appendingPathComponent("userdata.corrupt-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: userDataURL, to: aside)
        return (UserData(), true)
    }

    func save(_ data: UserData) throws { try write(data, to: userDataURL) }

    func loadIndex() -> IndexCache {
        guard let raw = try? Data(contentsOf: indexURL),
              let cache = try? JSONDecoder().decode(IndexCache.self, from: raw) else { return IndexCache() }
        return cache
    }

    func save(_ index: IndexCache) throws { try write(index, to: indexURL) }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
