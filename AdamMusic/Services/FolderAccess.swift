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
}

enum FolderAccess {
    static let audioExtensions: Set<String> = ["flac", "mp3", "m4a", "aac", "wav", "aif", "aiff", "caf"]
        .union(OggPacketReader.extensions)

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
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey]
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
                                    modified: modified))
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
            guard let data = try? Data(contentsOf: url), data.count <= 5 << 20 else { continue }
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            var playlist = M3UPlaylist.parse(text, name: url.deletingPathExtension().lastPathComponent)
            playlist.root = kind
            result.append(playlist)
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Incremental: a file with the same root, path, size and modification date reuses its cached track.
    /// Ogg files are converted into `converted` (once); without that folder they are left out.
    static func scan(roots: [ScanRoot], cache: [Track], converted: URL? = nil) async -> [Track] {
        var cached: [String: Track] = [:]
        for track in cache { cached[track.root.rawValue + "/" + track.relativePath] = track }
        var result: [Track] = []
        for root in roots {
            for file in listAudioFiles(in: root.url) {
                var oggTarget: URL?
                if OggPacketReader.extensions.contains(file.url.pathExtension.lowercased()) {
                    guard let converted else { continue }
                    oggTarget = OggConverter.convertedURL(in: converted, root: root.kind, relativePath: file.relativePath,
                                                          size: file.size, modified: file.modified)
                }
                if let hit = cached[root.kind.rawValue + "/" + file.relativePath],
                   hit.fileSize == file.size, hit.modified == file.modified,
                   oggTarget.map({ OggConverter.isDone($0) }) ?? true {
                    result.append(hit)
                    continue
                }
                // ponytail: one file at a time; use a TaskGroup if the first scan of a big library feels slow
                let read: (metadata: ScannedMetadata, artwork: Data?)
                if let oggTarget {
                    read = await MetadataReader.readOgg(url: file.url, convertingTo: oggTarget)
                } else {
                    read = await MetadataReader.read(url: file.url)
                }
                let (metadata, artwork) = read
                let track = Track.make(root: root.kind, relativePath: file.relativePath, metadata: metadata,
                                       created: file.created, modified: file.modified, fileSize: file.size)
                if !ArtworkCache.hasArtwork(for: track.albumKey), let cover = artwork ?? sidecarCover(next: file.url) {
                    ArtworkCache.store(cover, for: track.albumKey)
                }
                result.append(track)
            }
        }
        return result
    }

    private static func sidecarCover(next file: URL) -> Data? {
        let folder = file.deletingLastPathComponent()
        for name in ["cover.jpg", "folder.jpg", "cover.png"] {
            if let data = try? Data(contentsOf: folder.appendingPathComponent(name)) { return data }
        }
        return nil
    }
}
