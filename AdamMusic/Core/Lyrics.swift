import Foundation

/// SpotiFLAC embeds LRC lyrics ("[00:12.34]Zeile"); the player shows them as plain text.
enum Lyrics {
    private static let timestamp = #/^(\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\])+/#
    private static let header = #/^\[[a-zA-Z]+:[^\]]*\]$/#

    static func plain(_ raw: String) -> String {
        let lines = raw.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        return lines.compactMap { line -> String? in
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.wholeMatch(of: header) != nil { return nil }
            return text.replacing(timestamp, with: "").trimmingCharacters(in: .whitespaces)
        }
        .joined(separator: "\n")
    }

    /// nil when there is nothing to show.
    static func clean(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let text = plain(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
