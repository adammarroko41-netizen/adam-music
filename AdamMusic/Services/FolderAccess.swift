import Foundation

struct ScanRoot: Sendable {
    let url: URL
    let kind: RootKind
}

struct FileEntry {
    let url: URL
    let relativePath: String
    let size: Int64
    let created: Date
    let modified: Date
    /// false for a cloud file that is not on the device yet: reading it could block for a long time.
    var isDownloaded = true
}

enum FolderAccess {
    static let audioExtensions = Set(["flac", "mp3", "m4a", "aac", "wav", "aif", "aiff", "caf", "ac3", "ec3", "eac3"])
        .union(OggPacketReader.extensions)
    /// Seconds one file may take to read its tags before the scan moves on with the file name.
    static let readTimeout: Double = 20

    static func makeBookmark(for url: URL) throws -> Data {
        try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Resolves the bookmark and starts security-scoped access for the app's lifetime.
    /// nil if the folder is gone or unreachable.
    static func resolve(bookmark: Data) -> (url: URL, refreshed: Data?)? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        _ = url.startAccessingSecurityScopedResource()
        guard (try? url.checkResourceIsReachable()) == true else { return nil }
        return (url, stale ? (try? makeBookmark(for: url)) : nil)
    }

    static func listAudioFiles(in root: URL) -> [FileEntry] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey,
                                     .ubiquitousItemDownloadingStatusKey]
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                               options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }
        var result: [FileEntry] = []
        for case let url as URL in enumerator where audioExtensions.contains(url.pathExtension.lowercased()) {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            let path = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard path.hasPrefix(rootPath + "/") else { continue }
            let modified = values.contentModificationDate ?? .distantPast
            result.append(FileEntry(url: url, relativePath: String(path.dropFirst(rootPath.count + 1)),
                                    size: Int64(values.fileSize ?? 0), created: values.creationDate ?? modified,
                                    modified: modified,
                                    isDownloaded: values.ubiquitousItemDownloadingStatus.map { $0 == .current } ?? true))
        }
        return result.sorted { $0.relativePath < $1.relativePath }
    }

    /// .m3u/.m3u8 files anywhere in the folder; the file name (without extension) names the playlist.
    static func playlistFiles(in root: URL, kind: RootKind) -> [M3UPlaylist] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey],
                                                               options: [.skipsHiddenFiles, .skipsPackageDescendants])
        else { return [] }
        var result: [M3UPlaylist] = []
        for case let url as URL in enumerator where M3UPlaylist.extensions.contains(url.pathExtension.lowercased()) {
            guard var playlist = readPlaylist(url) else { continue }
            playlist.root = kind
            result.append(playlist)
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func readPlaylist(_ url: URL) -> M3UPlaylist? {
        guard let data = try? Data(contentsOf: url), data.count <= 5 << 20 else { return nil }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return M3UPlaylist.parse(text, name: url.deletingPathExtension().lastPathComponent)
    }

    /// Incremental: a file with the same root, path, size and modification date reuses its cached track.
    /// Only reads tags (Ogg files are converted afterwards). One file never holds up the scan for more than
    /// `readTimeout`; `progress(done, total)` follows every file that had to be read.
    static func scan(roots: [ScanRoot], cache: [Track],
                     progress: @escaping @Sendable (Int, Int) async -> Void = { _, _ in }) async -> [Track] {
        var cached: [String: Track] = [:]
        for track in cache { cached[track.root.rawValue + "/" + track.relativePath] = track }
        let listed = roots.map { root in (root, listAudioFiles(in: root.url)) }
        let total = listed.reduce(0) { $0 + $1.1.count }
        var done = 0
        var result: [Track] = []
        for (root, files) in listed {
            for file in files {
                done += 1
                let isOgg = OggPacketReader.extensions.contains(file.url.pathExtension.lowercased())
                if var hit = cached[root.kind.rawValue + "/" + file.relativePath],
                   hit.fileSize == file.size, hit.modified == file.modified {
                    // Read before version 1.5: add year and quality once, keep everything else (e.g. the length of an Ogg song).
                    if hit.quality == nil, file.isDownloaded {
                        let found = await read(file.url, isOgg: isOgg).metadata
                        hit.year = found.year
                        hit.quality = found.quality ?? AudioQuality(codec: file.url.pathExtension.uppercased())
                        await progress(done, total)
                    }
                    result.append(hit)
                    continue
                }
                var metadata = ScannedMetadata()
                var artwork: Data?
                var modified = file.modified
                if file.isDownloaded {
                    // ponytail: one file at a time; use a TaskGroup if the first scan of a big library feels slow
                    (metadata, artwork) = await read(file.url, isOgg: isOgg)
                } else {
                    // Still in the cloud: ask for it and use the file name; `distantPast` makes the next scan read it.
                    try? FileManager.default.startDownloadingUbiquitousItem(at: file.url)
                    modified = .distantPast
                }
                let track = Track.make(root: root.kind, relativePath: file.relativePath, metadata: metadata,
                                       created: file.created, modified: modified, fileSize: file.size)
                if file.isDownloaded, !ArtworkCache.hasArtwork(for: track.albumKey),
                   let cover = artwork ?? sidecarCover(next: file.url) {
                    ArtworkCache.store(cover, for: track.albumKey)
                }
                result.append(track)
                await progress(done, total)
            }
        }
        return result
    }

    private static func read(_ url: URL, isOgg: Bool) async -> (metadata: ScannedMetadata, artwork: Data?) {
        await Blocking.withTimeout(readTimeout, fallback: (ScannedMetadata(), nil)) {
            isOgg ? await MetadataReader.readOgg(url: url) : await MetadataReader.read(url: url)
        }
    }

    private static func sidecarCover(next file: URL) -> Data? {
        let folder = file.deletingLastPathComponent()
        for name in ["cover.jpg", "folder.jpg", "cover.png"] {
            if let data = try? Data(contentsOf: folder.appendingPathComponent(name)) { return data }
        }
        return nil
    }
}
