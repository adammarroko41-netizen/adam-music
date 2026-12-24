import Foundation

/// Text normalisation shared by IDs, sorting, search and playlist matching.
enum Normalizer {
    private static let featPattern = #"\s*[\(\[](feat\.?|ft\.?|with)\s[^\)\]]*[\)\]]"#

    static func norm(_ s: String) -> String {
        var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
        t = t.replacingOccurrences(of: featPattern, with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Every word of `query` occurs in `text`, in any order. Both already normalised.
    static func matches(_ text: String, _ query: String) -> Bool {
        !query.isEmpty && query.split(separator: " ").allSatisfy { text.contains($0) }
    }

    static func primaryArtist(_ artist: String) -> String {
        var result = artist
        for separator in [", ", " & ", " feat. ", " ft. ", " x "] {
            if let range = result.range(of: separator, options: .caseInsensitive) {
                result = String(result[..<range.lowerBound])
            }
        }
        let trimmed = result.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? artist : trimmed
    }
}

/// Stable identity of a song: ISRC if known, otherwise normalised title + primary artist.
struct SongID: RawRepresentable, Hashable, Codable, Comparable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }

    static func make(isrc: String?, title: String, artist: String) -> SongID {
        if let isrc = isrc?.trimmingCharacters(in: .whitespacesAndNewlines), !isrc.isEmpty {
            return SongID(rawValue: "isrc:" + isrc.uppercased())
        }
        return SongID(rawValue: "ta:" + titleArtistKey(title: title, artist: artist))
    }

    static func titleArtistKey(title: String, artist: String) -> String {
        Normalizer.norm(title) + "|" + Normalizer.norm(Normalizer.primaryArtist(artist))
    }

    static func < (a: SongID, b: SongID) -> Bool { a.rawValue < b.rawValue }
}
