import Foundation

struct LyricLine: Equatable {
    /// Seconds from the start; nil for plain (unsynced) lyrics.
    let time: Double?
    let text: String
}

/// SpotiFLAC embeds LRC lyrics ("[00:12.34]Zeile"). Synced lyrics follow the song like Apple Music;
/// plain text is shown as it is.
enum Lyrics {
    private static let stamp = #/^\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]/#
    private static let header = #/^\[[a-zA-Z]+:[^\]]*\]$/#
    private static let wordStamp = #/<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>/#

    /// nil when there is nothing to show.
    static func parse(_ raw: String?) -> [LyricLine]? {
        guard let raw else { return nil }
        let rows = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        var synced: [LyricLine] = []
        var plain: [String] = []
        for row in rows {
            var text = Substring(row.trimmingCharacters(in: .whitespaces))
            if text.wholeMatch(of: header) != nil { continue }
            var times: [Double] = []
            while let match = text.prefixMatch(of: stamp) {
                let seconds = Double(match.2.replacingOccurrences(of: ":", with: ".")) ?? 0
                times.append(Double(match.1)! * 60 + seconds)
                text = text[match.range.upperBound...]
            }
            let clean = String(text).replacing(wordStamp, with: "").trimmingCharacters(in: .whitespaces)
            if times.isEmpty { plain.append(clean) } else { synced += times.map { LyricLine(time: $0, text: clean) } }
        }
        if synced.contains(where: { !$0.text.isEmpty }) {
            return synced.sorted { $0.time! < $1.time! }
        }
        let text = plain.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { LyricLine(time: nil, text: String($0)) }
    }

    static func isSynced(_ lines: [LyricLine]) -> Bool { lines.first?.time != nil }

    /// Line being sung at `seconds`; nil before the first line.
    static func activeIndex(_ lines: [LyricLine], at seconds: Double) -> Int? {
        lines.lastIndex { ($0.time ?? .infinity) <= seconds + 0.2 }
    }
}
