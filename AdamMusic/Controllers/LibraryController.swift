import Foundation
import Observation

/// Owns the files, the index, playlists and user data. All UI reads go through here.
@MainActor
@Observable
final class LibraryController {
    private(set) var files: [Track] = []
    /// .m3u8 playlists found in the music folders (SpotiFLAC exports them).
    private(set) var playlistFiles: [M3UPlaylist] = []
    private(set) var index = LibraryIndex(files: [])
    private(set) var playlists: [ResolvedPlaylist] = []
    private(set) var userData = UserData()
    private(set) var isScanning = false
    /// „Einlesen 120 / 800“ or „OGG umwandeln 3 / 40“ while work runs; nil when idle.
    private(set) var progress: String?
    private(set) var isConverting = false
    private(set) var unplayable: Set<SongID> = []
    private(set) var spotiflacRoot: URL?
    private(set) var folderAccessLost = false
    /// Extra music folders that resolved at launch.
    private(set) var extraRoots: [UUID: URL] = [:]
    var message: String?

    @ObservationIgnored let store: Store
    @ObservationIgnored let localRoot: URL
    /// Converted copies of Ogg files (iOS cannot play Ogg). Not in Documents, so they never show up in the Files app.
    var convertedRoot: URL { store.directory.appendingPathComponent("Converted", isDirectory: true) }

    init(store: Store, localRoot: URL) {
        self.store = store
        self.localRoot = localRoot
        let loaded = store.loadUserData()
        userData = loaded.data
        if loaded.recovered {
            message = "Gespeicherte Daten waren beschädigt und wurden gesichert. Die App startet mit leerem Stand."
        }
        let cached = store.loadIndex()
        files = cached.files
        playlistFiles = cached.playlistFiles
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
        for folder in userData.extraFolders {
            guard let resolved = FolderAccess.resolve(bookmark: folder.bookmark) else { continue }
            extraRoots[folder.id] = resolved.url
            if let fresh = resolved.refreshed, let i = userData.extraFolders.firstIndex(where: { $0.id == folder.id }) {
                userData.extraFolders[i].bookmark = fresh
                persist()
            }
        }
        rebuild()
    }

    var needsFolder: Bool { userData.folderBookmark == nil }

    var favorites: [Track] {
        userData.favorites.sorted { $0.value > $1.value }.compactMap { index.byID[$0.key] }
    }

    func track(for id: SongID) -> Track? { index.byID[id] }

    /// What AVPlayer plays: the file itself, or for Ogg its converted copy (nil until converted).
    func url(for track: Track) -> URL? {
        guard let url = sourceURL(for: track) else { return nil }
        guard let converted = convertedURL(for: track) else { return url }
        return FileManager.default.fileExists(atPath: converted.path) ? converted : nil
    }

    /// The song's own file in its folder (tags, lyrics).
    func sourceURL(for track: Track) -> URL? {
        let base = track.root == .local ? localRoot : track.root == .spotiflac ? spotiflacRoot : extraRoot(track.root)
        guard let url = base?.appendingPathComponent(track.relativePath),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Where an Ogg track's playable copy lives; nil for every other format.
    func convertedURL(for track: Track) -> URL? {
        guard OggPacketReader.extensions.contains((track.relativePath as NSString).pathExtension.lowercased()) else { return nil }
        return OggConverter.convertedURL(in: convertedRoot, root: track.root, relativePath: track.relativePath,
                                         size: track.fileSize, modified: track.modified)
    }

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var scanAgain = false

    /// One scan at a time; a call during a scan waits for it. `foldersChanged`: the running scan does not know the
    /// new folder yet, so it goes round once more.
    func rescan(foldersChanged: Bool = false) async {
        if let scanTask {
            if foldersChanged { scanAgain = true }
            await scanTask.value
        } else {
            isScanning = true
            let task = Task {
                repeat {
                    scanAgain = false
                    await scanOnce()
                } while scanAgain
                isScanning = false
                scanTask = nil
                writeAutomaticBackup()
            }
            scanTask = task
            await task.value
        }
        await convertOggFiles()
    }

    private func scanOnce() async {
        if let root = spotiflacRoot, (try? root.checkResourceIsReachable()) != true {
            spotiflacRoot = nil
            folderAccessLost = true
        }
        for folder in userData.extraFolders {
            if let url = extraRoots[folder.id], (try? url.checkResourceIsReachable()) != true { extraRoots[folder.id] = nil }
        }
        var roots = [ScanRoot(url: localRoot, kind: .local)]
        if let spotiflacRoot { roots.append(ScanRoot(url: spotiflacRoot, kind: .spotiflac)) }
        for folder in userData.extraFolders {
            if let url = extraRoots[folder.id] { roots.append(ScanRoot(url: url, kind: folder.kind)) }
        }
        let scanRoots = roots
        let cache = files
        let converted = convertedRoot
        let report: @Sendable (Int, Int) async -> Void = { [weak self] done, total in
            await MainActor.run { self?.progress = "Einlesen \(done) / \(total)" }
        }
        let (scanned, lists) = await Task.detached(priority: .userInitiated) {
            let lists = scanRoots.filter { $0.kind != .local }.flatMap { FolderAccess.playlistFiles(in: $0.url, kind: $0.kind) }
            return (await FolderAccess.scan(roots: scanRoots, cache: cache, progress: report), lists)
        }.value
        progress = nil
        // Folder unreachable: keep showing what we knew instead of an empty library.
        let scannedKinds = Set(scanRoots.map(\.kind))
        let known = Set([RootKind.spotiflac, .local] + userData.extraFolders.map(\.kind))
        let kept = cache.filter { !scannedKinds.contains($0.root) && known.contains($0.root) }
        // A folder removed during the scan must not come back with its results.
        let updated = Track.separatingAtmos(scanned.filter { known.contains($0.root) } + kept)
        OggConverter.removeAll(in: converted, except: Set(updated.compactMap { convertedURL(for: $0)?.lastPathComponent }))
        // An unreachable folder keeps its known playlists, like its songs.
        let updatedLists = lists.filter { known.contains($0.root) }
            + playlistFiles.filter { !scannedKinds.contains($0.root) && known.contains($0.root) }
        if updated != files || updatedLists != playlistFiles {
            let before = livePlaylists()
            files = updated
            playlistFiles = updatedLists
            try? store.save(IndexCache(files: files, playlistFiles: playlistFiles))
            // One deleted playlist file is meant to go. All files (or all folders) gone at once means they were
            // moved or SpotiFLAC was reinstalled: keep them.
            let now = Set(livePlaylists().map(\.id))
            for kind in [SavedPlaylist.Kind.file, .folder] {
                let lists = before.filter { $0.kind == kind }
                if lists.count >= 2, !lists.contains(where: { now.contains($0.id) }) { keep(lists) }
            }
            rebuild()
        }
        dropSupersededCopies()
    }

    // MARK: Copies of playlists from files and folders

    /// Every playlist the folders supply right now, hidden ones included.
    private func livePlaylists(root: RootKind? = nil) -> [SavedPlaylist] {
        var seen = Set<String>()
        let fromFiles = playlistFiles.filter { root == nil || $0.root == root }
            .map { SavedPlaylist(kind: .file, name: $0.name, entries: $0.entries) }
        guard root == nil || root == .spotiflac else { return fromFiles.filter { seen.insert($0.id).inserted } }
        let byID = Dictionary(files.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let fromFolders = LibraryIndex.folderPlaylists(files: files, hidden: []).map { folder in
            SavedPlaylist(kind: .folder, name: folder.name, entries: folder.songs.compactMap { byID[$0] }.map {
                M3UPlaylist.Entry(fileName: ($0.relativePath as NSString).lastPathComponent, title: $0.title,
                                  artist: $0.artist, duration: $0.duration > 0 ? $0.duration : nil)
            })
        }
        return (fromFolders + fromFiles).filter { seen.insert($0.id).inserted }
    }

    /// Newer copies replace older ones of the same playlist.
    private func keep(_ lists: [SavedPlaylist]) {
        for list in lists {
            if let i = userData.savedPlaylists.firstIndex(where: { $0.id == list.id }) {
                userData.savedPlaylists[i] = list
            } else {
                userData.savedPlaylists.append(list)
            }
        }
        persist()
    }

    /// Once a folder supplies a playlist again, that one counts.
    private func dropSupersededCopies() {
        guard !userData.savedPlaylists.isEmpty else { return }
        let live = Set(livePlaylists().map(\.id))
        guard userData.savedPlaylists.contains(where: { live.contains($0.id) }) else { return }
        userData.savedPlaylists.removeAll { live.contains($0.id) }
        changed()
    }

    /// Only a copy in the app: it can be deleted, while one from a folder can only be hidden.
    func isSavedCopy(_ playlist: ResolvedPlaylist) -> Bool {
        let live = Set(livePlaylists().map(\.id))
        return !live.contains(playlist.id) && userData.savedPlaylists.contains { $0.id == playlist.id }
    }

    func deleteSavedCopy(_ playlist: ResolvedPlaylist) {
        userData.savedPlaylists.removeAll { $0.id == playlist.id }
        changed()
    }

    /// Any mix of .m3u/.m3u8 playlists, a SpotiFLAC backup (.zip) and a backup of this app (.json).
    func importBackupFiles(_ urls: [URL]) async {
        var results: [String] = []
        func collect() {
            if let text = message { results.append(text) }
            message = nil
        }
        message = nil
        let lists = urls.filter { M3UPlaylist.extensions.contains($0.pathExtension.lowercased()) }
        if !lists.isEmpty {
            await importPlaylists(lists)
            collect()
        }
        for url in urls where !lists.contains(url) {
            if url.pathExtension.lowercased() == "json" { restoreBackup(from: url) } else { await importBackup(from: url) }
            collect()
        }
        message = results.isEmpty ? nil : results.joined(separator: "\n")
    }

    func importPlaylists(_ urls: [URL]) async {
        let read = await Task.detached(priority: .userInitiated) {
            urls.compactMap { url -> M3UPlaylist? in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return FolderAccess.readPlaylist(url)
            }
        }.value.filter { !$0.entries.isEmpty }
        guard !read.isEmpty else {
            message = "In diesen Dateien wurden keine Playlists gefunden."
            return
        }
        keep(read.map { SavedPlaylist(kind: .file, name: $0.name, entries: $0.entries) })
        // Importing a hidden playlist means wanting to see it.
        for list in read { userData.hiddenFolders.remove(list.name) }
        changed()
        let ids = Set(read.map { "file:" + $0.name })
        let missing = playlists.filter { ids.contains($0.id) }.reduce(0) { $0 + $1.items.filter(\.isMissing).count }
        message = "\(ids.count) \(ids.count == 1 ? "Playlist" : "Playlists") importiert"
            + (read.count < urls.count ? " (\(urls.count - read.count) Dateien waren leer oder nicht lesbar)" : "")
            + (missing > 0 ? ", \(missing) Songs nicht gefunden." : ".")
    }

    // MARK: Automatic backup

    /// In the app's folder in the Files app („Adam Music → Sicherungen“).
    var automaticBackupDirectory: URL { localRoot.appendingPathComponent("Sicherungen", isDirectory: true) }
    static let automaticBackupLimit = 10

    /// At most one a day and only if something changed; the ten newest stay. An older state survives a loss that way.
    func writeAutomaticBackup(now: Date = Date()) {
        let day = now.formatted(.iso8601.year().month().day())
        let file = automaticBackupDirectory.appendingPathComponent("Adam Music Sicherung \(day).json")
        let manager = FileManager.default
        guard !manager.fileExists(atPath: file.path) else { return }
        let content = backupContent()
        guard !content.favorites.isEmpty || !content.ownPlaylists.isEmpty || !content.importedPlaylists.isEmpty
                || !content.savedPlaylists.isEmpty else { return }
        func existing() -> [URL] {
            ((try? manager.contentsOfDirectory(at: automaticBackupDirectory, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.lastPathComponent.hasPrefix("Adam Music Sicherung ") && $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        if let last = existing().last, let raw = try? Data(contentsOf: last),
           let previous = try? JSONDecoder().decode(UserData.self, from: raw), previous == content { return }
        guard let data = try? JSONEncoder().encode(content) else { return }
        do {
            try manager.createDirectory(at: automaticBackupDirectory, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch { return }
        for old in existing().dropLast(Self.automaticBackupLimit) { try? manager.removeItem(at: old) }
    }

    /// Makes the playable copy of every Ogg song that has none yet, one after another, after the scan has
    /// already shown the songs. A file that cannot be converted gets a marker and is not tried again.
    /// Runs once at a time; songs found by a scan meanwhile follow in the next round.
    func convertOggFiles() async {
        guard !isConverting else { return }
        isConverting = true
        defer { isConverting = false; progress = nil }
        // `distantPast` = still in the cloud; the next scan reads it and then it is converted.
        let pending = files.filter { track in
            track.modified != .distantPast && convertedURL(for: track).map { !OggConverter.isDone($0) } == true
        }
        for track in files where convertedURL(for: track).map({ OggConverter.hasFailed($0) }) == true { markFailed(track) }
        var durations: [String: Double] = [:]
        for (i, track) in pending.enumerated() {
            // The player may have converted it in the meantime.
            guard needsConversion(track) else { continue }
            progress = "OGG umwandeln \(i + 1) / \(pending.count)"
            if let seconds = await convert(track), track.duration == 0 {
                durations[track.root.rawValue + "/" + track.relativePath] = seconds
            }
        }
        applyDurations(durations)
    }

    /// An Ogg song that is here but has no playable copy yet.
    func needsConversion(_ track: Track) -> Bool {
        guard track.modified != .distantPast, let target = convertedURL(for: track) else { return false }
        return !OggConverter.isDone(target) && sourceURL(for: track) != nil
    }

    /// For the player: this song now, ahead of all others.
    func convertNow(_ track: Track) async {
        guard needsConversion(track) else { return }
        if let seconds = await convert(track), track.duration == 0 {
            applyDurations([track.root.rawValue + "/" + track.relativePath: seconds])
        }
    }

    @ObservationIgnored private var conversions: [URL: Task<Double?, Never>] = [:]

    /// One conversion per file, however many ask for it.
    private func convert(_ track: Track) async -> Double? {
        guard let source = sourceURL(for: track), let target = convertedURL(for: track) else { return nil }
        if let running = conversions[target] { return await running.value }
        let task = Task {
            await Blocking.run { () -> Double? in
                do { return try OggConverter.convert(source, to: target) } catch {
                    try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    FileManager.default.createFile(atPath: OggConverter.failureMarker(for: target).path, contents: nil)
                    return nil
                }
            }
        }
        conversions[target] = task
        let seconds = await task.value
        conversions[target] = nil
        if seconds == nil { markFailed(track) }
        return seconds
    }

    /// Only if the library really uses this file; the same song may also exist as FLAC.
    private func markFailed(_ track: Track) {
        if let used = index.byID[track.id], used.root == track.root, used.relativePath == track.relativePath {
            unplayable.insert(track.id)
        }
    }

    /// Vorbis length is only known after decoding.
    private func applyDurations(_ durations: [String: Double]) {
        guard !durations.isEmpty else { return }
        for i in files.indices {
            if let seconds = durations[files[i].root.rawValue + "/" + files[i].relativePath] { files[i].duration = seconds }
        }
        try? store.save(IndexCache(files: files, playlistFiles: playlistFiles))
        rebuild()
    }

    func setFolder(_ url: URL) async {
        _ = url.startAccessingSecurityScopedResource()
        do {
            userData.folderBookmark = try FolderAccess.makeBookmark(for: url)
        } catch {
            message = "Der Ordner konnte nicht gespeichert werden."
            return
        }
        var kept = Set<String>()
        if spotiflacRoot != url {
            // The new folder may not hold the playlists of the old one. If it is the old one's subfolder with the songs,
            // „all songs of that subfolder“ is no playlist any more.
            let lists = livePlaylists(root: .spotiflac).filter { $0.kind == .file || $0.name != url.lastPathComponent }
            keep(lists)
            kept = Set(lists.map(\.id))
            files.removeAll { $0.root == .spotiflac }
            playlistFiles.removeAll { $0.root == .spotiflac }
        }
        spotiflacRoot = url
        folderAccessLost = false
        changed()
        await rescan(foldersChanged: true)
        let stillCopies = userData.savedPlaylists.filter { kept.contains($0.id) }.count
        if stillCopies > 0 {
            message = "\(stillCopies) \(stillCopies == 1 ? "Playlist" : "Playlists") aus dem bisherigen Ordner \(stillCopies == 1 ? "bleibt" : "bleiben") erhalten."
        }
    }

    /// Extra folder with more music (not from SpotiFLAC). Its songs and .m3u8 playlists join the library;
    /// its subfolders make no playlists.
    func addFolder(_ url: URL) async {
        _ = url.startAccessingSecurityScopedResource()
        func key(_ u: URL?) -> String? { u?.resolvingSymlinksInPath().standardizedFileURL.path }
        let existing = [spotiflacRoot] + userData.extraFolders.map { extraRoots[$0.id] }
        guard !existing.contains(where: { key($0) == key(url) }) else {
            message = "Dieser Ordner ist schon eingetragen."
            return
        }
        let bookmark: Data
        do { bookmark = try FolderAccess.makeBookmark(for: url) } catch {
            message = "Der Ordner konnte nicht gespeichert werden."
            return
        }
        let folder = MusicFolder(name: url.lastPathComponent, bookmark: bookmark)
        userData.extraFolders.append(folder)
        extraRoots[folder.id] = url
        persist()
        await rescan(foldersChanged: true)
        let lists = playlistFiles.filter { $0.root == folder.kind }.count
        if lists > 0 { message = "„\(folder.name)“ hinzugefügt: \(lists) \(lists == 1 ? "Playlist" : "Playlists") gefunden." }
    }

    /// Single files from the Files app are copied into the app's own folder, so they stay playable without a bookmark.
    func importFiles(_ urls: [URL]) async {
        var copied = 0, present = 0
        for url in urls where FolderAccess.audioExtensions.contains(url.pathExtension.lowercased()) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let base = url.deletingPathExtension().lastPathComponent
            var target = localRoot.appendingPathComponent(url.lastPathComponent)
            // Same name and size = imported before; a second copy would only show up as a duplicate.
            if Self.fileSize(target) != nil, Self.fileSize(target) == Self.fileSize(url) {
                present += 1
                continue
            }
            var n = 2
            while FileManager.default.fileExists(atPath: target.path) {
                target = localRoot.appendingPathComponent("\(base) \(n).\(url.pathExtension)")
                n += 1
            }
            do {
                try FileManager.default.createDirectory(at: localRoot, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: url, to: target)
                copied += 1
            } catch { continue }
        }
        if copied == 0 && present > 0 {
            message = "Diese Songs sind schon in der Bibliothek."
        } else if copied + present == urls.count {
            message = "\(copied) \(copied == 1 ? "Song" : "Songs") importiert."
        } else {
            message = "\(copied) von \(urls.count) Dateien importiert (nur Audiodateien)."
        }
        await rescan()
    }

    private static func fileSize(_ url: URL) -> Int? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }

    /// Its songs go, its playlists stay as copies in the app.
    func removeFolder(_ id: UUID) {
        keep(livePlaylists(root: .extra(id)))
        userData.extraFolders.removeAll { $0.id == id }
        extraRoots[id] = nil
        files.removeAll { $0.root == .extra(id) }
        playlistFiles.removeAll { $0.root == .extra(id) }
        try? store.save(IndexCache(files: files, playlistFiles: playlistFiles))
        dropSupersededCopies()
        changed()
    }

    func isReachable(_ folder: MusicFolder) -> Bool { extraRoots[folder.id] != nil }

    /// Newest first, each album or playlist once, at most 12.
    func notePlayed(_ item: RecentItem) {
        var recent = userData.recentlyPlayed.filter { $0 != item }
        recent.insert(item, at: 0)
        userData.recentlyPlayed = Array(recent.prefix(12))
        persist()
    }

    /// Opened from the search. Newest first, each entry once, at most 20.
    func noteSearched(_ item: RecentItem) {
        userData.recentSearches = Array(([item] + userData.recentSearches.filter { $0 != item }).prefix(20))
        persist()
    }

    func removeSearch(_ item: RecentItem) {
        userData.recentSearches.removeAll { $0 == item }
        persist()
    }

    func clearSearches() {
        userData.recentSearches = []
        persist()
    }

    func importBackup(from url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let lists = try await Task.detached(priority: .userInitiated) {
                try SpotiflacBackupReader.read(zipAt: url)
            }.value
            // An empty backup (e.g. from a freshly installed SpotiFLAC) must not wipe the last import.
            guard !lists.isEmpty else { throw BackupError.noPlaylistsFound }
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

    /// Any playlist. Those from SpotiFLAC keep their file name; only the shown name changes.
    func rename(_ playlist: ResolvedPlaylist, to name: String) {
        if case .own(let id) = playlist.source { return renamePlaylist(id, to: name) }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        userData.playlistNames[playlist.key] = trimmed == playlist.originalName ? nil : trimmed
        changed()
    }

    func deletePlaylist(_ id: UUID) {
        userData.ownPlaylists.removeAll { $0.id == id }
        let key = ResolvedPlaylist.key(source: .own(id), name: "")
        if userData.customCovers.remove(key) != nil { PlaylistCoverStore.remove(for: key, in: coverDirectory) }
        changed()
    }

    func add(_ song: SongID, to id: UUID) { editPlaylist(id) { $0.songs.append(song) } }

    /// Into any playlist, imported ones included. Imported playlists skip songs they already hold.
    /// Returns how many songs went in.
    @discardableResult
    func add(_ songs: [SongID], to playlist: ResolvedPlaylist) -> Int {
        if case .own(let id) = playlist.source {
            songs.forEach { add($0, to: id) }
            return songs.count
        }
        var present = Set(playlist.playableIDs)
        let new = songs.filter { present.insert($0).inserted }
        guard !new.isEmpty else { return 0 }
        userData.playlistAdditions[playlist.key, default: []].append(contentsOf: new)
        changed()
        return new.count
    }

    /// Removes a song that was added in the app to an imported playlist.
    func removeAddition(at offset: Int, from key: String) {
        guard var list = userData.playlistAdditions[key], list.indices.contains(offset) else { return }
        list.remove(at: offset)
        userData.playlistAdditions[key] = list.isEmpty ? nil : list
        changed()
    }

    // MARK: Playlist pictures

    var coverDirectory: URL { store.directory.appendingPathComponent("PlaylistCovers", isDirectory: true) }

    func hasCustomCover(_ key: String) -> Bool { userData.customCovers.contains(key) }
    /// Goes up with every new or removed picture, so views redraw even when a picture is only replaced.
    private(set) var coverRevision = 0

    /// Picture from the photo library; false if it is not an image.
    @discardableResult
    func setCover(_ data: Data, for key: String) -> Bool {
        guard PlaylistCoverStore.save(data, for: key, in: coverDirectory) else {
            message = "Das Bild konnte nicht geladen werden."
            return false
        }
        userData.customCovers.insert(key)
        coverRevision += 1
        persist()
        return true
    }

    func removeCover(for key: String) {
        PlaylistCoverStore.remove(for: key, in: coverDirectory)
        userData.customCovers.remove(key)
        coverRevision += 1
        persist()
    }

    /// Up to four different album covers from the playlist's songs, in playlist order.
    func coverAlbums(for playlist: ResolvedPlaylist, limit: Int = 4) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for id in playlist.playableIDs {
            guard let album = index.byID[id]?.albumKey, seen.insert(album).inserted,
                  ArtworkCache.hasArtwork(for: album) else { continue }
            result.append(album)
            if result.count == limit { break }
        }
        return result
    }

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

    /// Folders and .m3u8 files are hidden by name; backup and automatic playlists by key.
    func hide(_ playlist: ResolvedPlaylist) {
        switch playlist.source {
        case .own: return
        case .folder, .file: hideFolder(playlist.originalName)
        case .backup, .atmos:
            userData.hiddenPlaylists[playlist.key] = playlist.name
            changed()
        }
    }

    func showPlaylist(_ key: String) {
        userData.hiddenPlaylists[key] = nil
        changed()
    }

    func hideFolder(_ name: String) {
        userData.hiddenFolders.insert(name)
        changed()
    }

    func showFolder(_ name: String) {
        userData.hiddenFolders.remove(name)
        changed()
    }

    // MARK: Backup of favourites and playlists

    /// Playlists from files and folders are written out as well, so a backup really holds all of them.
    private func backupContent() -> UserData {
        var content = userData.forBackup
        let live = livePlaylists()
        let ids = Set(live.map(\.id))
        content.savedPlaylists = live + content.savedPlaylists.filter { !ids.contains($0.id) }
        return content
    }

    func backupData() -> Data { (try? JSONEncoder().encode(backupContent())) ?? Data() }

    func restoreBackup(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // `UserData` reads any JSON object, so ask for a field only a real backup has.
        struct Probe: Decodable { let ownPlaylists: [OwnPlaylist] }
        guard let raw = try? Data(contentsOf: url), (try? JSONDecoder().decode(Probe.self, from: raw)) != nil,
              let backup = try? JSONDecoder().decode(UserData.self, from: raw) else {
            message = "Das ist keine Sicherung von Adam Music."
            return
        }
        userData.merge(backup)
        changed()
        dropSupersededCopies()
        let lists = backup.ownPlaylists.count + backup.importedPlaylists.count + backup.savedPlaylists.count
        message = "Sicherung eingelesen: \(backup.favorites.count) Favoriten, \(lists) \(lists == 1 ? "Playlist" : "Playlists")."
    }

    func markUnplayable(_ id: SongID) { unplayable.insert(id) }

    private func extraRoot(_ kind: RootKind) -> URL? {
        userData.extraFolders.first { $0.kind == kind }.flatMap { extraRoots[$0.id] }
    }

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
        let live = Set(livePlaylists().map(\.id))
        // The same file name in two folders is one playlist; two entries with one id would confuse the lists.
        var names = Set<String>()
        let lists = playlistFiles.filter { !userData.hiddenFolders.contains($0.name) && names.insert($0.name).inserted }
        playlists = PlaylistResolver.resolve(
            own: userData.ownPlaylists, imported: userData.importedPlaylists,
            folders: LibraryIndex.folderPlaylists(files: files, hidden: userData.hiddenFolders),
            files: lists,
            saved: userData.savedPlaylists.filter { !live.contains($0.id) && !userData.hiddenFolders.contains($0.name) },
            fileIDs: Dictionary(files.map { (M3UPlaylist.fileKey(($0.relativePath as NSString).lastPathComponent), $0.id) },
                                uniquingKeysWith: { first, _ in first }),
            additions: userData.playlistAdditions, names: userData.playlistNames,
            index: index)
            .filter { userData.hiddenPlaylists[$0.key] == nil }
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
        if ProcessInfo.processInfo.arguments.contains("-uitest-long-title") {
            try? AudioFixture.writeSilence(to: music.appendingPathComponent(
                "Ein sehr langer Songtitel der nicht in eine Zeile passt - Test Artist.wav"), seconds: 120)
        }
        if ProcessInfo.processInfo.arguments.contains("-uitest-picker") {
            // In the app's Documents, which the system's file picker shows under „On My iPhone“.
            let lists = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("backups")
            try? FileManager.default.createDirectory(at: lists, withIntermediateDirectories: true)
            try? "#EXTM3U\n#EXTINF:120,Test Artist - Test Song 2\n/x/Test Song 2 - Test Artist.wav\n"
                .write(to: lists.appendingPathComponent("AR.m3u8"), atomically: true, encoding: .utf8)
            try? AudioFixture.writeSilence(to: lists.appendingPathComponent("Neuer Song - Test Artist.wav"), seconds: 5)
        }
        return LibraryController(store: Store(directory: base.appendingPathComponent("Store", isDirectory: true)), localRoot: music)
    }
}
