import Foundation
import Observation

/// Owns the files, the index, playlists and user data. All UI reads go through here.
@MainActor
@Observable
final class LibraryController {
    private(set) var files: [Track] = []
    private(set) var index = LibraryIndex(files: [])
    private(set) var playlists: [ResolvedPlaylist] = []
    private(set) var userData = UserData()
    private(set) var isScanning = false
    private(set) var unplayable: Set<SongID> = []
    private(set) var spotiflacRoot: URL?
    private(set) var folderAccessLost = false
    var message: String?

    @ObservationIgnored let store: Store
    @ObservationIgnored let localRoot: URL

    init(store: Store, localRoot: URL) {
        self.store = store
        self.localRoot = localRoot
        let loaded = store.loadUserData()
        userData = loaded.data
        if loaded.recovered {
            message = "Gespeicherte Daten waren beschädigt und wurden gesichert. Die App startet mit leerem Stand."
        }
        files = store.loadIndex().files
        if let bookmark = userData.folderBookmark {
            if let resolved = FolderAccess.resolve(bookmark: bookmark) {
                spotiflacRoot = resolved.url
                if let fresh = resolved.refreshed {
                    userData.folderBookmark = fresh
                    persist()
                }
            } else {
                folderAccessLost = true
            }
        }
        rebuild()
    }

    var needsFolder: Bool { userData.folderBookmark == nil }

    var favorites: [Track] {
        userData.favorites.sorted { $0.value > $1.value }.compactMap { index.byID[$0.key] }
    }

    func track(for id: SongID) -> Track? { index.byID[id] }

    func url(for track: Track) -> URL? {
        let base = track.root == .local ? localRoot : spotiflacRoot
        guard let url = base?.appendingPathComponent(track.relativePath),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func rescan() async {
        guard !isScanning else { return }
        isScanning = true
        if let root = spotiflacRoot, (try? root.checkResourceIsReachable()) != true {
            spotiflacRoot = nil
            folderAccessLost = true
        }
        var roots = [ScanRoot(url: localRoot, kind: .local)]
        if let spotiflacRoot { roots.append(ScanRoot(url: spotiflacRoot, kind: .spotiflac)) }
        let scanRoots = roots
        let cache = files
        let scanned = await Task.detached(priority: .userInitiated) {
            await FolderAccess.scan(roots: scanRoots, cache: cache)
        }.value
        // Folder unreachable: keep showing what we knew instead of an empty library.
        let kept = spotiflacRoot == nil ? cache.filter { $0.root == .spotiflac } : []
        let updated = scanned + kept
        if updated != files {
            files = updated
            try? store.save(IndexCache(files: files))
            rebuild()
        }
        isScanning = false
    }

    func setFolder(_ url: URL) async {
        _ = url.startAccessingSecurityScopedResource()
        do {
            userData.folderBookmark = try FolderAccess.makeBookmark(for: url)
        } catch {
            message = "Der Ordner konnte nicht gespeichert werden."
            return
        }
        if spotiflacRoot != url { files.removeAll { $0.root == .spotiflac } }
        spotiflacRoot = url
        folderAccessLost = false
        persist()
        await rescan()
    }

    func importBackup(from url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let lists = try await Task.detached(priority: .userInitiated) {
                try SpotiflacBackupReader.read(zipAt: url)
            }.value
            userData.importedPlaylists = lists
            changed()
            let missing = playlists.filter { $0.source == .backup }.reduce(0) { $0 + $1.items.filter(\.isMissing).count }
            message = "\(lists.count) Playlists importiert" + (missing > 0 ? ", \(missing) Songs nicht gefunden." : ".")
        } catch BackupError.noPlaylistsFound {
            message = "In dieser Datei wurden keine SpotiFLAC-Playlists gefunden."
        } catch BackupError.tooLarge {
            message = "Die Datei ist zu groß (höchstens 200 MB)."
        } catch {
            message = "Die Datei konnte nicht gelesen werden. Ist es ein SpotiFLAC-Backup (.zip)?"
        }
    }

    func isFavorite(_ id: SongID) -> Bool { userData.favorites[id] != nil }

    func toggleFavorite(_ id: SongID) {
        userData.favorites[id] = isFavorite(id) ? nil : Date()
        persist()
    }

    @discardableResult
    func createPlaylist(name: String) -> UUID {
        let playlist = OwnPlaylist(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        userData.ownPlaylists.append(playlist)
        changed()
        return playlist.id
    }

    func renamePlaylist(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        editPlaylist(id) { $0.name = trimmed }
    }

    func deletePlaylist(_ id: UUID) {
        userData.ownPlaylists.removeAll { $0.id == id }
        changed()
    }

    func add(_ song: SongID, to id: UUID) { editPlaylist(id) { $0.songs.append(song) } }

    func removeItem(at offset: Int, from id: UUID) {
        editPlaylist(id) { if $0.songs.indices.contains(offset) { $0.songs.remove(at: offset) } }
    }

    /// SwiftUI `onMove` semantics.
    func moveItem(from source: Int, to destination: Int, in id: UUID) {
        editPlaylist(id) { playlist in
            guard playlist.songs.indices.contains(source), (0...playlist.songs.count).contains(destination) else { return }
            let song = playlist.songs.remove(at: source)
            playlist.songs.insert(song, at: destination > source ? destination - 1 : destination)
        }
    }

    func hideFolder(_ name: String) {
        userData.hiddenFolders.insert(name)
        changed()
    }

    func markUnplayable(_ id: SongID) { unplayable.insert(id) }

    private func editPlaylist(_ id: UUID, _ change: (inout OwnPlaylist) -> Void) {
        guard let i = userData.ownPlaylists.firstIndex(where: { $0.id == id }) else { return }
        change(&userData.ownPlaylists[i])
        changed()
    }

    private func changed() {
        persist()
        rebuild()
    }

    private func persist() {
        do { try store.save(userData) } catch { message = "Speichern fehlgeschlagen: \(error.localizedDescription)" }
    }

    private func rebuild() {
        index = LibraryIndex(files: files)
        playlists = PlaylistResolver.resolve(
            own: userData.ownPlaylists, imported: userData.importedPlaylists,
            folders: LibraryIndex.folderPlaylists(files: files, hidden: userData.hiddenFolders), index: index)
    }
}

extension LibraryController {
    /// `-uitest-library`: five silent 2-minute songs in a throw-away folder, no real data touched.
    static func uiTestInstance() -> LibraryController {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("uitest-\(UUID().uuidString)", isDirectory: true)
        let music = base.appendingPathComponent("Music", isDirectory: true)
        try? FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        for i in 1...5 {
            try? AudioFixture.writeSilence(to: music.appendingPathComponent("Test Song \(i) - Test Artist.wav"), seconds: 120)
        }
        return LibraryController(store: Store(directory: base.appendingPathComponent("Store", isDirectory: true)), localRoot: music)
    }
}
