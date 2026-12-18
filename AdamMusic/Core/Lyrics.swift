import Foundation

struct LyricLine: Equatable {
    /// Seconds from the start; nil for plain (unsynced) lyrics.
    let time: Double?
    let text: String
}

/// SpotiFLAC embeds LRC lyrics, often word-synced with a voice tag:
/// "[02:12.88]v1: <02:12.881>Clap<02:13.558>". Line stamps give the timing, word stamps and voice tags
/// ("v1:") are removed. Synced lyrics follow the song like Apple Music; plain text is shown as it is.
enum Lyrics {
    private static let stamp = #/^\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]/#
    private static let header = #/^\[[a-zA-Z]+:[^\]]*\]$/#
    private static let wordStamp = #/<(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)>/#
    private static let voice = #/^v\d+:\s*/#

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
                times.append(seconds(match.1, match.2))
                text = text[match.range.upperBound...].drop { $0 == " " }
            }
            if let match = text.prefixMatch(of: voice) { text = text[match.range.upperBound...] }
            // Word-synced line without a line stamp: its first word gives the time.
            if times.isEmpty, let match = text.prefixMatch(of: wordStamp) { times.append(seconds(match.1, match.2)) }
            let clean = String(text).replacing(wordStamp, with: "")
                .replacing(#/\s{2,}/#, with: " ").trimmingCharacters(in: .whitespaces)
            if times.isEmpty { plain.append(clean) } else { synced += times.map { LyricLine(time: $0, text: clean) } }
        }
        if synced.contains(where: { !$0.text.isEmpty }) {
            return synced.sorted { $0.time! < $1.time! }
        }
        let text = plain.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { LyricLine(time: nil, text: String($0)) }
    }

    private static func seconds(_ minutes: Substring, _ rest: Substring) -> Double {
        Double(minutes)! * 60 + (Double(rest.replacingOccurrences(of: ":", with: ".")) ?? 0)
    }

    static func isSynced(_ lines: [LyricLine]) -> Bool { lines.first?.time != nil }

    /// Line being sung at `seconds`; nil before the first line.
    static func activeIndex(_ lines: [LyricLine], at seconds: Double) -> Int? {
        lines.lastIndex { ($0.time ?? .infinity) <= seconds + 0.2 }
    }
}
