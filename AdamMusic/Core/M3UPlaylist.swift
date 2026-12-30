import Foundation

/// Copy of a playlist that comes from a file or a folder, kept in the app's own data: imported by hand, restored from a
/// backup, or saved because its folder was changed. Shown only while no folder supplies a playlist with the same id.
struct SavedPlaylist: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case file, folder }
    var kind: Kind
    var name: String
    var entries: [M3UPlaylist.Entry]
    /// Same as `ResolvedPlaylist.id` of the live playlist.
    var id: String { kind.rawValue + ":" + name }
}

/// A playlist file (.m3u / .m3u8) as SpotiFLAC exports it: the file name is the playlist name, the order is kept.
/// Paths point into SpotiFLAC's own app folder, so only the file name and the #EXTINF line are used.
struct M3UPlaylist: Codable, Hashable {
    struct Entry: Codable, Hashable {
        /// Last path component, e.g. "OPPOSITE - Don Toliver.flac".
        var fileName: String
        var title: String?
        var artist: String?
        var duration: Double?
    }

    var name: String
    var entries: [Entry]
    /// Folder the file was found in.
    var root = RootKind.spotiflac

    static let extensions: Set<String> = ["m3u", "m3u8"]

    /// "#EXTINF:157,Don Toliver - OPPOSITE" describes the path on the next line.
    static func parse(_ text: String, name: String) -> M3UPlaylist {
        var entries: [Entry] = []
        var info: (duration: Double?, artist: String?, title: String?)?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
            if line.hasPrefix("#EXTINF:") {
                let body = line.dropFirst("#EXTINF:".count)
                let comma = body.firstIndex(of: ",")
                let duration = Double(body[..<(comma ?? body.endIndex)].trimmingCharacters(in: .whitespaces))
                let label = comma.map { String(body[body.index(after: $0)...]) } ?? ""
                // Artist first; split at the first " - " (titles may contain " - " themselves).
                if let dash = label.range(of: " - ") {
                    info = (duration.flatMap { $0 > 0 ? $0 : nil }, String(label[..<dash.lowerBound]),
                            String(label[dash.upperBound...]))
                } else {
                    info = (duration.flatMap { $0 > 0 ? $0 : nil }, nil, label.isEmpty ? nil : label)
                }
            } else if !line.isEmpty, !line.hasPrefix("#") {
                let fileName = line.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? line
                entries.append(Entry(fileName: fileName, title: info?.title, artist: info?.artist, duration: info?.duration))
                info = nil
            }
        }
        return M3UPlaylist(name: name, entries: entries)
    }

    /// Case- and Unicode-form-insensitive key, so "Beéle" from the file matches "Beéle" on disk (NFC vs. NFD).
    static func fileKey(_ name: String) -> String {
        name.precomposedStringWithCanonicalMapping.lowercased()
    }
}
