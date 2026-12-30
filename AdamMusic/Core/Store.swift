import Foundation

struct OwnPlaylist: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var songs: [SongID] = []
}

/// An extra music folder from the settings (besides the SpotiFLAC folder).
struct MusicFolder: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var bookmark: Data
    var kind: RootKind { .extra(id) }
}

/// Something under „Zuletzt gespielt“ (albums and playlists) or „Zuletzt gesucht“ (all four).
enum RecentItem: Codable, Hashable {
    case album(String)
    case playlist(String)
    case artist(String)
    case song(SongID)
}

struct UserData: Codable, Equatable {
    var version = 1
    var favorites: [SongID: Date] = [:]
    var ownPlaylists: [OwnPlaylist] = []
    var importedPlaylists: [ImportedPlaylist] = []
    var hiddenFolders: Set<String> = []
    var folderBookmark: Data?
    var extraFolders: [MusicFolder] = []
    /// Newest first.
    var recentlyPlayed: [RecentItem] = []
    /// Songs added in the app to playlists that come from SpotiFLAC (backup, folder, .m3u8), by `ResolvedPlaylist.key`.
    /// Kept apart from the import, so a new import never loses them.
    var playlistAdditions: [String: [SongID]] = [:]
    /// Playlists (by key) with an own picture from the photo library; the picture itself is a file (PlaylistCoverStore).
    var customCovers: Set<String> = []
    /// Own names for playlists that come from SpotiFLAC, by `ResolvedPlaylist.key`.
    var playlistNames: [String: String] = [:]
    /// What was opened from the search, newest first.
    var recentSearches: [RecentItem] = []
    /// Hidden playlists from the backup and the automatic one: `ResolvedPlaylist.key` → name shown in the settings.
    var hiddenPlaylists: [String: String] = [:]
    /// Copies of playlists from files and folders, so they outlive their folder.
    var savedPlaylists: [SavedPlaylist] = []

    /// What a backup file holds: no folder permissions (only valid on this iPhone) and no pictures.
    var forBackup: UserData {
        var copy = self
        copy.folderBookmark = nil
        copy.extraFolders = []
        copy.recentlyPlayed = []
        copy.recentSearches = []
        copy.customCovers = []
        return copy
    }

    /// Adds what a backup holds and this library lacks; never removes or overwrites anything.
    mutating func merge(_ other: UserData) {
        favorites.merge(other.favorites) { mine, _ in mine }
        ownPlaylists += other.ownPlaylists.filter { list in !ownPlaylists.contains { $0.id == list.id } }
        importedPlaylists += other.importedPlaylists.filter { list in !importedPlaylists.contains { $0.name == list.name } }
        hiddenFolders.formUnion(other.hiddenFolders)
        playlistAdditions.merge(other.playlistAdditions) { mine, theirs in mine + theirs.filter { !mine.contains($0) } }
        playlistNames.merge(other.playlistNames) { mine, _ in mine }
        hiddenPlaylists.merge(other.hiddenPlaylists) { mine, _ in mine }
        savedPlaylists += other.savedPlaylists.filter { list in !savedPlaylists.contains { $0.id == list.id } }
    }
}

extension UserData {
    /// Missing keys fall back to defaults, so a future field never makes existing data look corrupt.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? version
        favorites = try c.decodeIfPresent([SongID: Date].self, forKey: .favorites) ?? [:]
        ownPlaylists = try c.decodeIfPresent([OwnPlaylist].self, forKey: .ownPlaylists) ?? []
        importedPlaylists = try c.decodeIfPresent([ImportedPlaylist].self, forKey: .importedPlaylists) ?? []
        hiddenFolders = try c.decodeIfPresent(Set<String>.self, forKey: .hiddenFolders) ?? []
        folderBookmark = try c.decodeIfPresent(Data.self, forKey: .folderBookmark)
        extraFolders = try c.decodeIfPresent([MusicFolder].self, forKey: .extraFolders) ?? []
        recentlyPlayed = try c.decodeIfPresent([RecentItem].self, forKey: .recentlyPlayed) ?? []
        playlistAdditions = try c.decodeIfPresent([String: [SongID]].self, forKey: .playlistAdditions) ?? [:]
        customCovers = try c.decodeIfPresent(Set<String>.self, forKey: .customCovers) ?? []
        playlistNames = try c.decodeIfPresent([String: String].self, forKey: .playlistNames) ?? [:]
        recentSearches = try c.decodeIfPresent([RecentItem].self, forKey: .recentSearches) ?? []
        hiddenPlaylists = try c.decodeIfPresent([String: String].self, forKey: .hiddenPlaylists) ?? [:]
        savedPlaylists = try c.decodeIfPresent([SavedPlaylist].self, forKey: .savedPlaylists) ?? []
    }
}

/// Rebuildable scan cache; losing it only costs a full rescan.
struct IndexCache: Codable, Equatable {
    var version = 1
    var files: [Track] = []
    var playlistFiles: [M3UPlaylist] = []
}

/// What was playing, so the app continues there after a restart.
struct PlaybackState: Codable {
    var queue: PlaybackQueue
    var contextName: String
}

/// Three JSON files, written atomically. A user-data file that cannot be read is moved aside,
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

    private var playbackURL: URL { directory.appendingPathComponent("playback.json") }

    func loadPlayback() -> PlaybackState? {
        (try? Data(contentsOf: playbackURL)).flatMap { try? JSONDecoder().decode(PlaybackState.self, from: $0) }
    }

    func save(_ playback: PlaybackState) throws { try write(playback, to: playbackURL) }

    func save(_ index: IndexCache) throws { try write(index, to: indexURL) }

    private func write<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}
