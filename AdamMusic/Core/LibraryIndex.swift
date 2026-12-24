import Foundation

struct Album: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let tracks: [Track]
}

struct Artist: Identifiable, Hashable {
    let id: String
    let name: String
    let tracks: [Track]
}

struct FolderPlaylist: Hashable {
    let name: String
    let songs: [SongID]
}

/// Derived, read-only views of the scanned files. Rebuilt whenever files change.
struct LibraryIndex {
    let tracks: [Track]
    /// Albums with the newest files first, for the start screen.
    let newestAlbums: [Album]
    let byID: [SongID: Track]
    let albums: [Album]
    let artists: [Artist]
    /// Position and first letter of every song by title and by artist, for sorting and the A–Z bar.
    let sortKeys: [SongID: SortKey]
    struct SortKey {
        let title: Int, titleLetter: String
        var artist = 0, artistLetter = "#"
    }
    private let byTitleArtist: [String: [Track]]
    private let searchKeys: [SongID: String]

    init(files: [Track]) {
        var chosen: [SongID: Track] = [:]
        for file in files {
            if let existing = chosen[file.id], existing.sortPath <= file.sortPath { continue }
            chosen[file.id] = file
        }
        byID = chosen

        let keyed = chosen.values.map { track in
            (key: Normalizer.norm(track.title) + "\u{1}" + Normalizer.norm(track.artist) + "\u{1}" + track.id.rawValue,
             artist: Normalizer.norm(track.artist), track: track)
        }
        .sorted { $0.key < $1.key }
        let sorted = keyed.map(\.track)
        tracks = sorted
        var order: [SongID: SortKey] = [:]
        for (i, entry) in keyed.enumerated() { order[entry.track.id] = SortKey(title: i, titleLetter: Self.letter(entry.key)) }
        for (i, entry) in keyed.enumerated().sorted(by: { ($0.element.artist, $0.offset) < ($1.element.artist, $1.offset) })
            .map(\.element).enumerated() {
            order[entry.track.id]?.artist = i
            order[entry.track.id]?.artistLetter = Self.letter(entry.artist)
        }
        sortKeys = order

        albums = Dictionary(grouping: sorted, by: \.albumKey).map { key, group in
            let ordered = group.sorted {
                ($0.discNumber ?? 1, $0.trackNumber ?? Int.max, Normalizer.norm($0.title))
                    < ($1.discNumber ?? 1, $1.trackNumber ?? Int.max, Normalizer.norm($1.title))
            }
            return Album(id: key, title: ordered[0].album, artist: ordered[0].displayAlbumArtist, tracks: ordered)
        }
        .sorted { (Normalizer.norm($0.title), $0.id) < (Normalizer.norm($1.title), $1.id) }

        newestAlbums = Array(albums.map { (album: $0, added: $0.tracks.map(\.created).max() ?? .distantPast) }
            .sorted { ($1.added, $0.album.id) < ($0.added, $1.album.id) }
            .map(\.album).prefix(12))

        artists = Dictionary(grouping: sorted) { Normalizer.norm($0.primaryArtist) }
            .map { key, group in Artist(id: key, name: group[0].primaryArtist, tracks: group) }
            .sorted { $0.id < $1.id }

        byTitleArtist = Dictionary(grouping: sorted) { SongID.titleArtistKey(title: $0.title, artist: $0.artist) }

        var keys: [SongID: String] = [:]
        for t in sorted { keys[t.id] = Normalizer.norm(t.title + " " + t.artist + " " + t.album) }
        searchKeys = keys
    }

    /// A–Z, everything else „#“. Expects normalised text.
    static func letter(_ text: String) -> String {
        guard let first = text.first, ("a"..."z").contains(first) else { return "#" }
        return first.uppercased()
    }

    func search(_ query: String) -> [Track] {
        let q = Normalizer.norm(query)
        guard !q.isEmpty else { return [] }
        let hits = tracks.filter { Normalizer.matches(searchKeys[$0.id] ?? "", q) }
        // Songs that hold the words exactly as typed come first.
        let exact = hits.filter { searchKeys[$0.id]?.contains(q) == true }
        return exact + hits.filter { searchKeys[$0.id]?.contains(q) != true }
    }

    func candidates(title: String, artist: String) -> [Track] {
        byTitleArtist[SongID.titleArtistKey(title: title, artist: artist)] ?? []
    }

    /// Every direct subfolder of the SpotiFLAC root becomes a playlist, ordered by download time.
    /// Uses all files (not the de-duplicated tracks): a song may live in several playlist folders.
    static func folderPlaylists(files: [Track], hidden: Set<String>) -> [FolderPlaylist] {
        var grouped: [String: [Track]] = [:]
        for file in files {
            guard let folder = file.playlistFolder, !hidden.contains(folder) else { continue }
            grouped[folder, default: []].append(file)
        }
        return grouped.map { name, group in
            let ordered = group.sorted {
                ($0.created, $0.modified, $0.relativePath) < ($1.created, $1.modified, $1.relativePath)
            }
            var seen = Set<SongID>()
            return FolderPlaylist(name: name, songs: ordered.map(\.id).filter { seen.insert($0).inserted })
        }
        .sorted { (Normalizer.norm($0.name), $0.name) < (Normalizer.norm($1.name), $1.name) }
    }
}
