import Foundation

struct PlaylistItem: Hashable {
    /// nil = song not found locally (shown greyed out, keeps its position).
    let songID: SongID?
    let title: String
    let artist: String
    /// Position in `UserData.playlistAdditions` for songs added in the app to an imported playlist.
    var addedIndex: Int? = nil
    var isMissing: Bool { songID == nil }
}

struct ResolvedPlaylist: Identifiable, Hashable {
    enum Source: Hashable { 
        case own(UUID), backup, folder, file
        /// Made by the app: every Dolby Atmos song.
        case atmos
    }
    let id: String
    /// Shown name; may be changed in the app.
    fileprivate(set) var name: String
    /// Name from SpotiFLAC. Everything stored for the playlist hangs on this one.
    let originalName: String
    let source: Source
    let items: [PlaylistItem]

    init(id: String, name: String, source: Source, items: [PlaylistItem]) {
        self.id = id
        self.name = name
        originalName = name
        self.source = source
        self.items = items
    }

    var playableIDs: [SongID] { items.compactMap(\.songID) }

    /// Stable across imports and restarts (unlike the backup's position): additions and pictures hang on it.
    var key: String { Self.key(source: source, name: originalName) }

    static func key(source: Source, name: String) -> String {
        switch source {
        case .own(let id): "own:\(id.uuidString)"
        case .backup: "backup:" + Normalizer.norm(name)
        case .folder: "folder:" + Normalizer.norm(name)
        case .file: "file:" + Normalizer.norm(name)
        case .atmos: "auto:atmos"
        }
    }
}

enum PlaylistResolver {
    static let durationTolerance: Double = 3

    /// ISRC first, then normalised title + primary artist; several hits are decided by duration (±3 s).
    static func match(_ entry: ImportedEntry, in index: LibraryIndex) -> SongID? {
        if let isrc = entry.isrc, let track = index.byID[SongID.make(isrc: isrc, title: "", artist: "")] {
            return track.id
        }
        let candidates = index.candidates(title: entry.title, artist: entry.artist)
        guard candidates.count > 1, let duration = entry.durationSeconds else { return candidates.first?.id }
        return candidates
            .map { (track: $0, delta: abs($0.duration - duration)) }
            .filter { $0.delta <= durationTolerance }
            .min { $0.delta < $1.delta }?
            .track.id
    }

    static func resolve(own: [OwnPlaylist], imported: [ImportedPlaylist], folders: [FolderPlaylist],
                        files: [M3UPlaylist] = [], saved: [SavedPlaylist] = [], fileIDs: [String: SongID] = [:],
                        additions: [String: [SongID]] = [:], names: [String: String] = [:],
                        index: LibraryIndex) -> [ResolvedPlaylist] {
        /// Songs added in the app go after the imported ones.
        func withAdditions(_ items: [PlaylistItem], _ source: ResolvedPlaylist.Source, _ name: String) -> [PlaylistItem] {
            let added = additions[ResolvedPlaylist.key(source: source, name: name)] ?? []
            return items + added.enumerated().map { offset, id in
                var entry = item(for: id, in: index)
                entry.addedIndex = offset
                return entry
            }
        }
        func items(_ entries: [M3UPlaylist.Entry]) -> [PlaylistItem] {
            entries.map { entry in
                let title = entry.title ?? FilenameParser.parse(entry.fileName).title
                let artist = entry.artist ?? FilenameParser.parse(entry.fileName).artist
                // File name first (exact file), then title + artist + duration like the backup.
                let id = fileIDs[M3UPlaylist.fileKey(entry.fileName)].flatMap { index.byID[$0] != nil ? $0 : nil }
                    ?? match(ImportedEntry(title: title, artist: artist, durationSeconds: entry.duration), in: index)
                return id.map { item(for: $0, in: index) } ?? PlaylistItem(songID: nil, title: title, artist: artist)
            }
        }
        // A saved folder joins the backup playlist of the same name, like a live one.
        let importedNames = Set(imported.map { Normalizer.norm($0.name) })
        let savedFolders = saved.filter { $0.kind == .folder }
        let folders = folders + savedFolders.filter { importedNames.contains(Normalizer.norm($0.name)) }
            .map { FolderPlaylist(name: $0.name, songs: items($0.entries).compactMap(\.songID)) }
        var result = own.map { playlist in
            ResolvedPlaylist(id: "own:\(playlist.id.uuidString)", name: playlist.name, source: .own(playlist.id),
                             items: playlist.songs.map { item(for: $0, in: index) })
        }
        var mergedFolders = Set<String>()
        for (offset, playlist) in imported.enumerated() {
            var items = playlist.entries.map { PlaylistItem(songID: match($0, in: index), title: $0.title, artist: $0.artist) }
            let key = Normalizer.norm(playlist.name)
            if let folder = folders.first(where: { Normalizer.norm($0.name) == key }) {
                mergedFolders.insert(folder.name)
                var present = Set(items.compactMap(\.songID))
                for id in folder.songs where present.insert(id).inserted {
                    items.append(item(for: id, in: index))
                }
            }
            result.append(ResolvedPlaylist(id: "backup:\(offset)", name: playlist.name, source: .backup,
                                           items: withAdditions(items, .backup, playlist.name)))
        }
        for folder in folders where !mergedFolders.contains(folder.name) {
            result.append(ResolvedPlaylist(id: "folder:\(folder.name)", name: folder.name, source: .folder,
                                           items: withAdditions(folder.songs.map { item(for: $0, in: index) }, .folder, folder.name)))
        }
        for playlist in savedFolders where !importedNames.contains(Normalizer.norm(playlist.name)) {
            result.append(ResolvedPlaylist(id: playlist.id, name: playlist.name, source: .folder,
                                           items: withAdditions(items(playlist.entries), .folder, playlist.name)))
        }
        let fileLists = files.map { (name: $0.name, entries: $0.entries) }
            + saved.filter { $0.kind == .file }.map { (name: $0.name, entries: $0.entries) }
        for playlist in fileLists {
            result.append(ResolvedPlaylist(id: "file:\(playlist.name)", name: playlist.name, source: .file,
                                           items: withAdditions(items(playlist.entries), .file, playlist.name)))
        }
        let atmos = index.tracks.filter(\.isAtmos)
        if !atmos.isEmpty {
            result.insert(ResolvedPlaylist(id: "auto:atmos", name: "Dolby Atmos", source: .atmos,
                                           items: atmos.map { item(for: $0.id, in: index) }), at: 0)
        }
        for i in result.indices { result[i].name = names[result[i].key] ?? result[i].name }
        return result
    }

    private static func item(for id: SongID, in index: LibraryIndex) -> PlaylistItem {
        guard let track = index.byID[id] else { return PlaylistItem(songID: nil, title: "Nicht verfügbar", artist: "") }
        return PlaylistItem(songID: id, title: track.title, artist: track.artist)
    }
}
